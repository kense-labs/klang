# MessageTranslation

Request a translation and compare it with the original message.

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
kui add ai-translate
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.ai_translate;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_ai_translate::new("ai-translate");
    kui_ai_translate::render(state, ui)
}
```

## Interaction

Pick a language from the floating list. Use arrows and Enter to select, Escape to close, and Show original to return. Retry preserves the last readable message.


## API

`update_translation` · `(ticket, Result<String, ()>, finished, cx)`

TranslationRequest carries the ticket and target language. Call update_translation with cumulative text; mark the final update. Set credit to the actual model name and use byline and portrait for author details.

Event: `TranslationRequest`.


## Motion

New chunks replace the dimmed text sentence by sentence. Cached translations and the original crossfade. Stale tickets never overwrite the active request.

Desktop GPU and web use the exact same pure K KUI component.
