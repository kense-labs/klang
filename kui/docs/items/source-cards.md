# CitationShelf

Browse references associated with an answer and inspect a source.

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
kui add source-cards
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.source_cards;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_source_cards::new("source-cards");
    kui_source_cards::render(state, ui)
}
```

## Interaction

Inline citations reveal the corresponding source and overflow. Navigation is host-owned.

## API

`cite` · `(index, cx)`

Citation contains a domain, title, passage and URL. Use cite(index, cx) for inline references and SourceEvent to open or retry.

Event: `SourceEvent`.

## Motion

The grid keeps its outgoing cards while it folds; hovering a source for 320ms reveals its passage and later cards can be inspected immediately.

Desktop GPU and web use the exact same pure K KUI component.
