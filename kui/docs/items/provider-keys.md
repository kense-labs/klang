# CredentialPanel

Manage a provider credential with masked display and validation feedback.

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
kui add provider-keys
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.provider_keys;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_provider_keys::new("provider-keys");
    kui_provider_keys::render(state, ui)
}
```

## Interaction

The host owns key storage. A replacement is applied only after its own test passes. Remove hides that row immediately and emits Remove after an independent five-second undo window. Escape and Undo restore keyboard focus. The preview uses an in-memory vault.

## API

Test carries a draft and ticket. Check awaiting(ticket) before persisting, then call tested(ticket, masked, window, cx). RetestKey carries only provider and ticket; finish with retested. Complete Reveal with revealed and report Copy through copy_finished. with_mask_only disables access to a full secret. The existing `tested(ticket, Option<String>, &Window, cx)` accepts only the active candidate. A failed test keeps the previous key and returns focus to the input. `KeyAction::Restore` reports an undo while the secret is still in the host. `with_demo_inputs` exposes local sample keys for use in previews.

## Motion

The inline form follows a measured 240ms spring. Status and last-used text fade out over 100ms and in over 160ms. Reveal remasks after five seconds. Reduced motion skips travel and the countdown ring.

Desktop GPU and web use the exact same pure K KUI component.
