# Password strength

Check a new password against a visible policy as you type.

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
kui add password-strength
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.password_strength;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_password_strength::new("password-strength");
    kui_password_strength::render(state, ui)
}
```

Strength gives the 0–4 level and each rule result. Supply custom rules with with_policy.

## Interaction

Type or paste, then activate the eye, Suggest one or Save. A failed policy check keeps your entry. Four segments fill in sequence and fulfilled rules draw checks. New errors shake once.

- Event: `StrengthEvent`.
- Preview: [English](/en/kui/components/password-strength/) · [中文](/kui/components/password-strength/).
