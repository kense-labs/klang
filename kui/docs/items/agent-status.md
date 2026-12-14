# WorkBadge

Show the current activity of an assistant during a run.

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
kui add agent-status
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_status;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_status::new("agent-status");
    kui_agent_status::render(state, ui)
}
```

## Interaction

Keep the trigger compact. Display detailed progress only while expanded.

## API

`new` · `(id, agent, activity, Vec<Step>)`

The host updates activity, elapsed seconds and step results. WorkBadge owns the disclosure state.

## Motion

The active label crossfades with 2px travel and its measured single-line width retargets on a 240ms spring. A rotating arc marks unfinished steps; reduced motion leaves the arc still, and completing the run replaces the centre glyph with a check.

Desktop GPU and web use the exact same pure K KUI component.
