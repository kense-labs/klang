# GenerationReadout

Inspect token usage and timing for a generated response.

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
kui add generation-stats
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.generation_stats;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_generation_stats::new("generation-stats");
    kui_generation_stats::render(state, ui)
}
```

## Interaction

Read first-token latency, throughput, output tokens and cost. Open Details for latency and per-token cost, and copy the stats as JSON. Failed runs can be retried.


## API

`set_metrics` · `(Metrics, cx)`

Use Metrics for counts, latency, prices and samples. set_state provides the five run states, set_usage adds cached and reasoning tokens, and variant selects a card or inline readout. RetryGeneration is emitted on Retry.

Event: `RetryGeneration`.


## Motion

Details unfolds over 260ms; output counts interpolate over 100ms and snap down on a reset. The sparkline keeps up to 48 samples.

Desktop GPU and web use the exact same pure K KUI component.
