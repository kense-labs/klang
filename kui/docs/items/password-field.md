# Password field

Reveal or mask an access key without losing the editing position.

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
kui add password-field
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.password_field;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_password_field::new("password-field");
    kui_password_field::render(state, ui)
}
```

The initial value is masked. FieldEvent::Visibility reports whether it is revealed.

## Interaction

Tab to the eye and press Enter or Space to reveal or mask the same value. A stroke travels across the eye while the value changes visibility in place.

- Event: `FieldEvent`.
- Preview: [English](/en/kui/components/password-field/) · [中文](/kui/components/password-field/).
