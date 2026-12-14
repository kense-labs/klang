# MentionInput

Search people while composing and insert the chosen mention at the caret.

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
kui add mention-input
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.mention_input;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_mention_input::new("mention-input");
    kui_mention_input::render(state, ui)
}
```

## Interaction

Type @ for people or # for channels. Up and Down move the highlight, Tab or Enter inserts a match, and Escape dismisses suggestions. Shift+Enter inserts a new line. Enter posts when the list is closed.

## API

`new` · `(label, Vec<Mention>, window, cx)`

new receives the host roster. with_details adds searchable descriptions keyed by ID. value returns the draft and tagged UTF-8 byte ranges. On post, the control emits MentionValue with those ranges and MentionEvent::Submitted with the plain text.

## Motion

Preserves outgoing candidates and slides the active option plate on arrow navigation.

Desktop GPU and web use the exact same pure K KUI component.
