# Swipe actions

Triage the inbox by swiping a message or choosing the same command from its menu.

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
kui add swipe-actions
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.swipe_actions;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_swipe_actions::new("swipe-actions");
    kui_swipe_actions::render(state, ui)
}
```

Supply stable row and action IDs. Removing actions collapse the row; keep_row actions leave it visible. Restore by row ID.

## Interaction

Drag horizontally to reveal. Swipe farther to commit. Tab to More actions; use arrows and Enter. Undo restores the message in place. The front follows the drag. Release projects velocity into a resting stop or full commit; dismissal slides out and closes the gap.

- Event: `SwipeSelection`.
- Preview: [English](/en/kui/components/swipe-actions/) · [中文](/kui/components/swipe-actions/).
