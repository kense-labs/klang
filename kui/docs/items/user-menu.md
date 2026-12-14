# User menu

An account entry point with destinations, a theme preference and asynchronous sign-out.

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
kui add user-menu
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.user_menu;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_user_menu::new("user-menu");
    kui_user_menu::render(state, ui)
}
```

Handle Navigate, Appearance, Presence and SignOut in the host. After sign-out resolves call finish_sign_out; false leaves the menu ready to retry.

## Interaction

Enter opens the account menu. Up and Down move between rows; Left and Right change the active preference without closing. Escape dismisses. The account panel opens from the avatar. On small screens the same commands rise in a bottom sheet.

- Event: `AccountEvent`.
- Preview: [English](/en/kui/components/user-menu/) · [中文](/kui/components/user-menu/).
