# Confirm morph

Delete a sample project, cancel, retry or undo without opening a separate dialog.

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
kui add confirm-morph
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.confirm_morph;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_confirm_morph::new("confirm-morph");
    kui_confirm_morph::render(state, ui)
}
```

Mount the entity as a KUI child. Click arms the action. Hold requires one second on the answer; Countdown gives a cancellable three-second grace period after the answer.

## Interface

The control, its nested actions and their highlights use the theme’s `radius.md` (8px by default).

- Event: `ConfirmRequest { ticket, intent }`.
- API: `set_mode(ConfirmMode, cx) / complete(ticket, ok, cx)`.
- Implementation: `registry/src/components/confirm_morph.rs`.
- Preview: [English](/en/kui/components/confirm-morph/) · [中文](/kui/components/confirm-morph/).
