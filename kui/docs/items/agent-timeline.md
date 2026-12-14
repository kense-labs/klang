# RunLanes

Follow the steps of an agent run and inspect individual results.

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
kui add agent-timeline
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_timeline;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_timeline::new("agent-timeline");
    kui_agent_timeline::render(state, ui)
}
```

## Interaction

Place work on a shared time axis. Select a span to highlight its direct handoff. Drag the axis or use arrow keys to seek by one second. Home and End jump to the first and last frame. Seeking pauses playback. Choose 1× or 2× from the speed control.

## API

`new` · `(id, title, lanes, Vec<Span>)`

Each Span specifies lane, start/end seconds, operation kind and an optional parent index. SpanSelected carries the activated index.

`with_models(Vec<const u8[:]>)` adds secondary lane labels by index. `with_totals(impl const u8[:])` adds a host-formatted readout.

Event: `SpanSelected`.

## Motion

Bars and the playhead share the elapsed time. Each dependency elbow draws into the next lane during the first 360ms of its destination span.

Desktop GPU and web use the exact same pure K KUI component.
