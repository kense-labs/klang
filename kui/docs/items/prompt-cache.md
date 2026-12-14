# Prompt cache

Explain host-provided prompt cache outcomes and request costs.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add prompt-cache`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.prompt_cache;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_prompt_cache::new("prompt-cache");
    kui_prompt_cache::render(state, ui)
}
```

## Interaction

The host supplies outcomes, token counts, costs, latency and cache lifetime. Requests require matching IDs; failures preserve prior results and stale responses are ignored. Simulated values must be labelled.

## API

Use `with_model(name)` to identify the model that produced the supplied cache metrics.

`resolve` · `(u64, Result<(CacheResult, CacheState, u64, Option<u64>), const u8[:]>, kui_ui::Ui&)`

Next request emits PromptCacheAction; resolve supplies the result or error. An optional changed segment can be armed before sending.

Event: `PromptCacheAction`.

## Motion

Confirmed result bars transition into view. The local sample supports play, pause, step and reset, with a simulated expiry countdown. For a host-driven component, playback is optional via `with_sample_playback(autoplay)`; call `advance_sample(cx)` on visible 250ms ticks. The cache-flight animation and full visual comparison are pending.

Desktop GPU and web use the exact same pure K KUI component.
