# CommandDesk

Choose and run an assistant command against a selection.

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
kui add ai-command
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.ai_command;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_ai_command::new("ai-command");
    kui_ai_command::render(state, ui)
}
```

## Interaction

Filter host commands or submit a question. Changing mode invalidates the previous answer stream.

## API

`with_model(model)` displays a model label and its supported brand mark. When the editor has focus, Tab switches to Ask AI and submits a nonempty query. Escape returns from Ask AI to search and cancels any pending answer.

`receive` · `(ticket, Result<String, ()>, done, cx)`

Command provides ID, name, group and shortcut hint. CommandEvent separates navigation, question submission and cancellation.

Event: `CommandEvent`.

## Motion

Search and answer views share a fixed results area, crossfading with 2px travel. New streamed text ranges fade independently for 140ms.

Desktop GPU and web use the exact same pure K KUI component.
