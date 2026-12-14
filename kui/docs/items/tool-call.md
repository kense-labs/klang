# InvocationInspector

Inspect a tool invocation, its arguments and its result.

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
kui add tool-call
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.tool_call;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_tool_call::new("tool-call");
    kui_tool_call::render(state, ui)
}
```

## Interaction

Open a call to inspect its input and output, and copy the input. Approve, deny or retry one call at a time; a running call rejects duplicates.


## API

`new` · `(id, Vec<Invocation>)`

Invocation binds its named tool, arguments, output and ToolState. Use durations for optional timing labels. Resolve actions by the index carried in ToolAction.

Event: `ToolAction`.


## Motion

The group and detail panels fold to measured height over 260ms; rows enter with a 20ms stagger. Reduced motion keeps labels and status icons steady.

Desktop GPU and web use the exact same pure K KUI component.
