# Textarea

Write a multiline project note, select text across lines and drag the bottom corner to resize.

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
kui add textarea
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.textarea;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_textarea::new("textarea");
    kui_textarea::render(state, ui)
}
```

Textarea preserves line breaks. set_description can display a live count supplied by the host.

## Interaction

When using a Pinyin IME, the first `n` appears once as marked text. Choosing `你` replaces that text, and cancelling removes the unfinished syllable. Outside composition, Enter inserts a line. Shift with arrows extends the selection; drag the handle to change height. Helper and error feedback stay below the editable area while resizing.

- Event: `FieldEvent`.
- Preview: [English](/en/kui/components/textarea/) · [中文](/kui/components/textarea/).
