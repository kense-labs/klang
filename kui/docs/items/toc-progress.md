# ReadingOutline

Navigate article sections and track reading progress.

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
kui add toc-progress
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.toc_progress;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_toc_progress::new("toc-progress");
    kui_toc_progress::render(state, ui)
}
```

## Interaction

Scroll the article or jump to a heading. The active section and remaining minutes follow the viewport.

## API

`new` · `(title, Vec<ReadingSection>, minutes: u32) → Self`

Sections carry a heading, text and nesting depth. Events report a visible section index.

`with_byline` places optional author and publication text below the title. The outline measures wrapped headings to position the connecting line and marker.

Event: `SectionChanged`.

## Motion

The reading marker tracks the fraction through the active section on a spring; jumping links scroll the article smoothly.

Desktop GPU and web use the exact same pure K KUI component.
