# Reactions

Add a reaction to a release note, change your vote, or pick another symbol.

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
kui add reactions
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.reactions;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_reactions::new("reactions");
    kui_reactions::render(state, ui)
}
```

Supply picker options and initial counts. ReactionChanged supplies the changed ID, count and personal selection.

## Interaction

Enter or Space toggles a count. From Add reaction, use arrows, Home or End; Enter chooses and Escape returns to the add button. Digits roll up or down with the count. New pills expand, and the picker highlight follows its active option. A thin ring marks your own reactions. The moving highlight only indicates the current option; its caption has a check when you have already reacted.

- Event: `ReactionChanged`.
- Preview: [English](/en/kui/components/reactions/) · [中文](/kui/components/reactions/).
