# PromptShelf

Start a new conversation from a short list of suggested questions.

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
kui add starter-prompts
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.starter_prompts;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_starter_prompts::new("starter-prompts");
    kui_starter_prompts::render(state, ui)
}
```

## Interaction

Filter or shuffle prompts. Picking a card fills and focuses the editor.

## API

`with_model(model)` displays the model beside the composer. A recognized app name in `Prompt::app` displays its brand mark.

`new` · `(id, greeting, Vec<Prompt>, window, cx)`

Populate Prompt with its group, app, title, detail and draft text. PromptSent carries a trimmed draft.

Event: `PromptSent`.

## Motion

App, title and helper copy crossfade inside each card. Consecutive card slots delay by 35ms, and a second shuffle retains the interrupted label mixture.

Desktop GPU and web use the exact same pure K KUI component.
