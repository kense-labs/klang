# Action button

Save changes → Saving → Saved; the acknowledgement resets after 2.4 seconds.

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
kui add action-button
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.action_button;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_action_button::new("action-button");
    kui_action_button::render(state, ui)
}
```

Mount the entity as a KUI child. Host completes the current ticket. Pending suppresses duplicate clicks; stale completions are ignored.

The label rises 2px and fades in over 160ms. The shell follows its shaped width; success resets after 2.4s.

## Interface

The control uses the theme’s `radius.md` (8px by default).

- Event: `Commit { ticket, next }`.
- API: `complete(ticket, ok, cx)`.
- Implementation: `registry/src/components/action_button.rs`.
- Preview: [English](/en/kui/components/action-button/) · [中文](/kui/components/action-button/).
